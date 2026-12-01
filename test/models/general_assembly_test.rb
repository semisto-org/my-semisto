require "test_helper"

# Epic #355 — Phase 5. AG du hub : validations, « prochaine AG », scoping.
class GeneralAssemblyTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  test "held_on est requis" do
    assembly = @hub.general_assemblies.new
    assert_not assembly.valid?
    assert assembly.errors[:held_on].present?
  end

  test "next_for : première AG future du hub, aujourd'hui compris" do
    @hub.general_assemblies.create!(held_on: Date.current - 1.year, title: "AG passée")
    proche = @hub.general_assemblies.create!(held_on: Date.current + 1.month)
    @hub.general_assemblies.create!(held_on: Date.current + 6.months)
    hubs(:catalunya).general_assemblies.create!(held_on: Date.current + 1.week) # autre hub

    assert_equal proche, GeneralAssembly.next_for(@hub)

    aujourdhui = @hub.general_assemblies.create!(held_on: Date.current)
    assert_equal aujourdhui, GeneralAssembly.next_for(@hub), "aujourd'hui compte comme future"
  end

  test "next_for : nil sans AG future" do
    @hub.general_assemblies.create!(held_on: Date.current - 1.month)
    assert_nil GeneralAssembly.next_for(@hub)
  end

  test "documents attachés et purge en cascade avec l'AG" do
    assembly = @hub.general_assemblies.create!(held_on: Date.current + 1.month)
    assembly.documents.attach(io: StringIO.new("PV de l'AG"), filename: "pv.txt", content_type: "text/plain")
    assert assembly.documents.attached?
    assert_difference -> { ActiveStorage::Attachment.count }, -1 do
      assembly.destroy!
    end
  end
end
