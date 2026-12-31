require "test_helper"

# Calendrier unique (Michael, 2026-12-15) : la reprise qui réunit dans l'Agenda
# du hub (QG) les événements de tous les projets. Ce banc gèle :
# - les événements d'un projet ordinaire (archivé compris) rejoignent le QG,
#   une série avec TOUTES ses occurrences, toujours attachées à leur règle ;
# - chacun emporte le pôle de son ancien projet (couleur et filtre de l'agenda),
#   sans écraser un pôle déjà posé, et jamais un pôle éteint ;
# - restent où ils sont : les séances d'une session Academy, les événements d'un
#   modèle de projet, d'un projet à la corbeille, ou jetés dans leur projet ;
# - rejouée, la reprise ne trouve plus rien.
class Calendar::SingleCalendarTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @pole = @hub.poles.create!(label: "Design Labs", enabled: true)
    @off = @hub.poles.create!(label: "Ancien pôle", enabled: false)
  end

  def project(name, **attrs)
    p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @admin, **attrs)
    p.install_tool!(kind: "schedule", name: "Calendrier", creator: @admin)
    p
  end

  def event(project, title, **attrs)
    Recording.compose!(bucket: project, creator: @admin, parent: project.schedule_root!(creator: @admin), title: title,
                       recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 12, 20, 9), **attrs))
  end

  def service = Calendar::SingleCalendar.new(hub: @hub, actor: @admin)

  test "réunit les événements des projets dans le QG, avec le pôle de leur ancien projet" do
    orchard = project("Verger", pole: @pole)
    range = project("Rangé", pole: @off, status: "archived")
    single = event(orchard, "Taille")
    already = event(orchard, "Déjà colorée", pole: @hub.poles.create!(label: "Academy", enabled: true))
    archive = event(range, "Ancien chantier")

    r = service.move!
    qg = @hub.hq_project

    [ single, already, archive ].each { |rec| assert_equal qg.id, rec.reload.bucket_id, rec.title }
    assert_equal qg.schedule_root!(creator: @admin).id, single.parent_id
    assert_equal @pole.id, single.recordable.reload.pole_id
    assert_equal "Academy", already.recordable.reload.pole.label, "un pôle déjà posé n'est pas écrasé"
    assert_nil archive.recordable.reload.pole_id, "un pôle éteint n'est jamais recopié"
    assert_equal 3, r.moved
    assert_equal 0, service.to_move.count, "rejouée, la reprise ne trouve plus rien"
  end

  test "une série part avec toutes ses occurrences, qui restent attachées et reçoivent le pôle" do
    orchard = project("Verger", pole: @pole)
    rule = event(orchard, "Les midis", recurrence: "weekly", recurrence_role: "series")
    RecurrenceExpander.expand!(rule.recordable, until_date: Date.new(2027, 1, 31))
    occurrences = rule.recordable.series_instances.reload.to_a
    assert occurrences.size >= 3

    service.move!
    qg = @hub.hq_project

    assert_equal qg.id, rule.reload.bucket_id
    occurrences.each do |occ|
      occ.reload
      assert_equal qg.id, occ.recording.bucket_id
      assert_equal rule.recordable.id, occ.series_id, "l'occurrence reste dans sa série"
      assert_equal @pole.id, occ.pole_id
    end
  end

  test "restent en place : séances Academy, modèles, projet à la corbeille, événement jeté" do
    session = project("Session taille", kind: "academy")
    template = project("Modèle", is_template: true)
    discarded = project("Jeté")
    orchard = project("Verger")
    class_session = event(session, "Jour 1")
    example = event(template, "Exemple")
    in_trash = event(discarded, "Oublié")
    discarded.trash!
    the_in_trash = event(orchard, "Supprimé")
    the_in_trash.trash!

    service.move!

    assert_equal session.id, class_session.reload.bucket_id
    assert_equal template.id, example.reload.bucket_id
    assert_equal discarded.id, in_trash.reload.bucket_id
    assert_equal orchard.id, the_in_trash.reload.bucket_id
  end

  test "l'aperçu compte par projet, sans rien toucher" do
    orchard = project("Verger")
    2.times { |i| event(orchard, "E#{i}") }
    assert_equal [ [ orchard, 2 ] ], service.preview
    assert_equal orchard.id, orchard.recordings.where(recordable_type: "ScheduleEntry").first.bucket_id
  end
end
