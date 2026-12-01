require "test_helper"

class CardTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @columns = @table.children.where(recordable_type: "CardColumn").order(:position)
  end

  test "install creates Triage / En cours / Not Now / Terminé columns" do
    assert_equal %w[triage normal not_now done], @columns.map { |c| c.recordable.kind }
  end

  test "card completion is column membership (done-kind)" do
    triage = @columns.first
    done = @columns.last
    card = Recording.compose!(bucket: @project, creator: @user, parent: triage, recordable: Card.new, title: "Bug")
    assert_not card.recordable.done?
    card.update!(parent: done)
    assert card.recordable.reload.done?
  end

  test "the pause is carried by the card, not deduced from its column (ISC-129)" do
    work = @columns.find { |c| c.recordable.normal? }
    card = Recording.compose!(bucket: @project, creator: @user, parent: work, recordable: Card.new, title: "Bug").recordable
    assert_not card.on_hold, "une carte naît active"

    card.update!(on_hold: true)
    assert card.reload.on_hold
    assert_equal work.id, card.recording.parent_id, "la pause ne déplace pas la carte hors de sa colonne"
    # La colonne ignore l'état de ses cartes : la pause se lit sur la carte seule.
    assert work.recordable.normal?

    card.update!(on_hold: false)
    assert_not card.reload.on_hold
  end

  test "a card accepts multiple assignees (ISC-124)" do
    triage = @columns.first
    card = Recording.compose!(bucket: @project, creator: @user, parent: triage, recordable: Card.new, title: "Bug").recordable
    card.assignee_ids = [ @user.id, users(:two).id ]
    assert_equal 2, card.assignees.count
  end
end
