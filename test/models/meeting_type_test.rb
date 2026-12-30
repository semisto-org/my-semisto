require "test_helper"

# Phase 12 T1 (ISC-810) — le type de réunion : référentiel PAR HUB, nom unique
# dans son hub (deux « Semisto Day » scinderaient la lignée), et suppression
# sans emporter les réunions (D1 : le type est optionnel).
class MeetingTypeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  test "exige un nom" do
    type = MeetingType.new(hub: @hub)
    assert_not type.valid?
    assert_includes type.errors.attribute_names, :name
  end

  test "le nom est unique PAR HUB" do
    @hub.meeting_types.create!(name: "Semisto Day")
    duplicate = @hub.meeting_types.build(name: "Semisto Day")
    assert_not duplicate.valid?
    assert_includes duplicate.errors.attribute_names, :name

    # Le même nom reste libre dans un AUTRE hub — le référentiel est scopé.
    assert hubs(:catalunya).meeting_types.build(name: "Semisto Day").valid?
  end

  test "supprimer un type détype les réunions sans les supprimer" do
    user = users(:one)
    project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: user)
    schedule = project.install_tool!(kind: "schedule", name: "Agenda", creator: user).root_recording
    recording = Recording.compose!(bucket: project, creator: user, parent: schedule,
                                   recordable: ScheduleEntry.new(starts_at: 3.days.from_now),
                                   title: "Semisto Day — automne")
    type = @hub.meeting_types.create!(name: "Semisto Day")
    recording.recordable.update!(meeting_type: type)

    type.destroy!
    assert_nil recording.recordable.reload.meeting_type_id
    assert recording.reload.present?
  end
end
