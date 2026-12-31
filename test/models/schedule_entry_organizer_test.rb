require "test_helper"

# #746 — la jointure « qui organise » : unicité, et INDÉPENDANCE d'avec les
# participants (décision Michael du 2026-08-20 : organiser n'implique pas
# participer, ni l'inverse) — sauf qu'un NOUVEL organisateur rejoint les
# participants d'office (Michael, 2026-10-21), quitte à s'en retirer ensuite.
class ScheduleEntryOrganizerTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @other_one = users(:two)
    hub = hubs(:wallonie)
    @project = Project.create!(hub: hub, name: "Chantier", kind: "circle", creator: @user)
    schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                                    recordable: ScheduleEntry.new(starts_at: 10.days.from_now),
                                    title: "Chantier participatif")
    @entry = @recording.recordable
  end

  test "une personne n'organise qu'une fois le même événement" do
    @entry.organizers << @user
    duplicate = ScheduleEntryOrganizer.new(schedule_entry: @entry, user: @user)
    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :user_id
  end

  test "organiser et participer sont deux listes INDÉPENDANTES" do
    @entry.organizers = [ @user ]
    @entry.participants = [ @other_one ]
    assert_equal [ @user ], @entry.reload.organizers.to_a
    assert_equal [ @other_one ], @entry.participants.to_a

    # Et on peut être les deux.
    @entry.participants = [ @other_one, @user ]
    assert_equal [ @user ], @entry.reload.organizers.to_a
    assert_includes @entry.participants, @user
  end

  test "désigner retourne les NOUVEAUX, et rien quand rien ne change" do
    assert_equal [ @user ], @entry.designate_organizers!([ @user.id ])
    assert_empty @entry.designate_organizers!([ @user.id ])
    assert_equal [ @other_one ], @entry.designate_organizers!([ @user.id, @other_one.id ])
    # Une liste vide retire tout le monde (sémantique PATCH).
    @entry.designate_organizers!([])
    assert_empty @entry.reload.organizers
  end

  test "un NOUVEL organisateur rejoint les participants d'office" do
    @entry.participants = [ @other_one ]
    @entry.designate_organizers!([ @user.id ])
    assert_equal [ @other_one, @user ].map(&:id).sort, @entry.reload.participant_ids.sort
  end

  test "déjà participant : pas de doublon" do
    @entry.participants = [ @user ]
    @entry.designate_organizers!([ @user.id ])
    assert_equal [ @user.id ], @entry.reload.participant_ids
  end

  test "un organisateur qui s'est retiré des participants n'y revient pas au réenregistrement" do
    @entry.designate_organizers!([ @user.id ])
    @entry.designate_participants!([])
    @entry.designate_organizers!([ @user.id ])
    assert_empty @entry.reload.participants
  end

  test "retirer un organisateur ne le retire pas des participants" do
    @entry.designate_organizers!([ @user.id ])
    @entry.designate_organizers!([])
    assert_equal [ @user.id ], @entry.reload.participant_ids
  end

  test "un désigné à MOINS de 5 jours du début est marqué rappelé d'office" do
    @entry.update!(starts_at: 3.days.from_now)
    @entry.designate_organizers!([ @user.id ])
    link = ScheduleEntryOrganizer.find_by(schedule_entry: @entry, user: @user)
    assert_not_nil link.reminded_at, "sa désignation vient de le prévenir — le rappel J-5 n'a plus rien à dire"
  end

  test "un désigné à PLUS de 5 jours du début attend son rappel" do
    @entry.update!(starts_at: 10.days.from_now)
    @entry.designate_organizers!([ @user.id ])
    assert_nil ScheduleEntryOrganizer.find_by(schedule_entry: @entry, user: @user).reminded_at
  end

  test "l'événement détruit emporte ses jointures" do
    @entry.organizers = [ @user, @other_one ]
    assert_difference -> { ScheduleEntryOrganizer.count }, -2 do
      @entry.destroy!
    end
  end
end
