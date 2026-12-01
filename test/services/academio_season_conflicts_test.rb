require "test_helper"

# Refonte, étape 6 (2026-10-16) — la règle des conflits de la Saison.
class AcademioSeasonConflictsTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @day = 10.days.from_now.to_date
    @lieu = @hub.training_locations.create!(name: "Naninne")
  end

  test "deux séances d'une MÊME session ne se gênent jamais" do
    project = academy("Focus", location: @lieu)
    a = seance(project, @day, 9, 12)
    b = seance(project, @day, 10, 13)

    assert_empty Academio::SeasonConflicts.for([ a, b ], hub: @hub)
  end

  test "même lieu : seulement si les heures se chevauchent" do
    matin = seance(academy("Taille", location: @lieu), @day, 9, 12)
    aprem = seance(academy("Greffe", location: @lieu), @day, 13, 17)
    assert_empty Academio::SeasonConflicts.for([ matin, aprem ], hub: @hub)

    journee = seance(academy("Visite", location: @lieu), @day, nil, nil, all_day: true)
    conflicts = Academio::SeasonConflicts.for([ matin, aprem, journee ], hub: @hub)
    assert_equal %i[location location], conflicts[journee.id].map(&:kind)
    assert_equal [ "Visite" ], conflicts[matin.id].map(&:detail)
  end

  test "le lieu écrit sur la séance prime sur celui de la session, sauf un lien de visio" do
    a = seance(academy("Taille", location: @lieu), @day, 9, 12, location: "Ahinvaux")
    b = seance(academy("Greffe", location: @lieu), @day, 9, 12)
    assert_empty Academio::SeasonConflicts.for([ a, b ], hub: @hub)

    c = seance(academy("Visio", location: @lieu), @day, 9, 12, location: "https://meet.google.com/abc")
    assert_equal [ :location ], Academio::SeasonConflicts.for([ b, c ], hub: @hub)[c.id].map(&:kind)
  end

  test "un congé du hub marque chaque séance qui le touche" do
    TrainingHoliday.create_period!(hub: @hub, starts_on: @day + 1, label: "Pont")
    deux_jours = seance(academy("Focus"), @day, nil, nil, all_day: true, ends: @day + 1)

    conflicts = Academio::SeasonConflicts.for([ deux_jours ], hub: @hub)
    assert_equal [ Academio::SeasonConflicts::Conflict.new(:holiday, "Pont") ], conflicts[deux_jours.id]
  end

  private

  def academy(name, location: nil)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, training_location: location)
  end

  def seance(project, day, from, to, all_day: false, ends: nil, location: nil)
    schedule = project.tools.find_by(kind: "schedule")&.root_recording ||
               project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    starts = all_day ? day.in_time_zone : day.in_time_zone.change(hour: from)
    finish = all_day ? (ends || day).in_time_zone.end_of_day : day.in_time_zone.change(hour: to)
    Recording.compose!(bucket: project, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts, ends_at: finish, all_day: all_day, location: location),
                       title: "#{project.name} séance")
  end
end
