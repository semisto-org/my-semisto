require "test_helper"

# Where hours can be noted once « projets » are gone: pôles, the collective
# (its life, the board…) and Academy activities; never a design project.
class HoursTargetsTest < ActiveSupport::TestCase
  setup do
    @me = users(:one)
    @hub = hubs(:wallonie)
  end

  def project(name, kind: "circle", pole: nil, tracked: true)
    p = Project.create!(hub: @hub, name: name, kind: kind, pole: pole, creator: @me, time_tracking_enabled: tracked)
    p.project_memberships.find_or_create_by!(user: @me)
    p
  end

  def groups = HoursTargets.new(@me, @hub).groups.to_h { |g| [ g[:label], g[:projects].map { |p| p[:name] } ] }

  test "pôles, the collective and Academy activities, each in its group; no design, no untracked" do
    pole = Pole.where(hub: @hub).first || Pole.create!(hub: @hub, label: "Pépinière-école")
    project("Pépinière-école", pole: pole)
    project("Conseil d'administration")
    project("Cursus 2026-2027", kind: "academy", pole: pole)
    project("Verger d'un client", kind: "design")
    project("Sans suivi", tracked: false)

    g = groups
    assert_includes g["Pôles"], "Pépinière-école"
    assert_includes g["Le collectif"], "Conseil d'administration"
    assert_includes g["Activités de l'Academy"], "Cursus 2026-2027"
    assert_empty g.values.flatten & [ "Verger d'un client", "Sans suivi" ]
  end

  test "the HQ reads « Vie du collectif » and comes first in its group" do
    hq = @hub.projects.find_by(kind: "hq") || project("Semisto HQ", kind: "hq")
    hq.update!(time_tracking_enabled: true)
    hq.project_memberships.find_or_create_by!(user: @me)
    project("Achats")

    assert_equal "Vie du collectif", groups["Le collectif"].first
    assert_equal "Vie du collectif", HoursTargets.label(hq)
    assert_nil HoursTargets.label(nil)
  end

  test "an empty group is not offered" do
    assert HoursTargets.new(@me, @hub).groups.none? { |g| g[:projects].empty? }
  end
end
