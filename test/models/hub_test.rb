require "test_helper"

class HubTest < ActiveSupport::TestCase
  test "auto-generates a slug from the name on create" do
    hub = Hub.create!(name: "Semisto Test Hub")
    assert_equal "semisto-test-hub", hub.slug
  end

  test "requires a unique slug" do
    Hub.create!(name: "Dup", slug: "dup")
    assert_not Hub.new(name: "Other", slug: "dup").valid?
  end

  # ISC-38 — a default HQ project per hub, idempotent.
  test "ensure_hq! creates exactly one HQ project and is idempotent" do
    hub = Hub.create!(name: "HQ Hub")
    admin = users(:one)
    assert_difference -> { hub.projects.where(kind: "hq").count }, 1 do
      hub.ensure_hq!(admin)
    end
    assert_no_difference -> { hub.projects.where(kind: "hq").count } do
      hub.ensure_hq!(admin)
    end
    assert_equal "HQ", hub.hq_project.name
  end
end
