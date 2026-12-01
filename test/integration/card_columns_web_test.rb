require "test_helper"

class CardColumnsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    cols = @table.children.where(recordable_type: "CardColumn").order(:position)
    @triage = cols.first
    @done = cols.last
  end

  test "add, rename and remove a normal column" do
    post card_table_card_columns_path(@table), params: { card_column: { title: "Revue" } }
    column = Recording.where(recordable_type: "CardColumn").order(:created_at).last

    patch card_column_path(column), params: { card_column: { title: "Validation" } }
    assert_equal "Validation", column.reload.title

    assert_difference -> { Recording.where(recordable_type: "CardColumn").active.count }, -1 do
      delete card_column_path(column)
    end
  end

  test "Triage is renamable but Done is not (ISC-121)" do
    patch card_column_path(@triage), params: { card_column: { title: "Boîte de réception" } }
    assert_redirected_to card_table_path(@table)
    assert_equal "Boîte de réception", @triage.reload.title

    patch card_column_path(@done), params: { card_column: { title: "Hacked" } }
    assert_response :forbidden
    assert_not_equal "Hacked", @done.reload.title
  end

  test "system columns cannot be archived or trashed (ISC-121/131.3)" do
    delete card_column_path(@triage)
    assert_response :forbidden
    post archive_card_column_path(@triage)
    assert_response :forbidden
    delete card_column_path(@done)
    assert_response :forbidden
    post archive_card_column_path(@done)
    assert_response :forbidden
    assert_equal "active", @triage.reload.status
    assert_equal "active", @done.reload.status
  end

  test "a work column can be archived (ISC-131.3)" do
    post card_table_card_columns_path(@table), params: { card_column: { title: "Revue" } }
    column = Recording.where(recordable_type: "CardColumn").order(:created_at).last
    post archive_card_column_path(column)
    assert_equal "archived", column.reload.status
  end

  test "color a column from the palette, then clear it (ISC-131.2)" do
    patch card_column_path(@triage), params: { card_column: { color: "green" } }
    assert_equal "green", @triage.recordable.reload.color

    patch card_column_path(@triage), params: { card_column: { color: "" } }
    assert_nil @triage.recordable.reload.color
  end

  test "adding a column keeps Done last (ISC-131)" do
    post card_table_card_columns_path(@table), params: { card_column: { title: "Revue" } }
    ordered = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at)
    assert ordered.last.recordable.done?, "Done must remain the last column"
  end

  test "archiving a non-empty work column takes its cards along (ISC-131.3)" do
    post card_table_card_columns_path(@table), params: { card_column: { title: "Revue" } }
    column = Recording.where(recordable_type: "CardColumn").order(:created_at).last
    post card_column_cards_path(column), params: { card: { title: "Tâche" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    post archive_card_column_path(column)
    assert_equal "archived", column.reload.status
    assert_equal "archived", card.reload.status
  end

  test "the model itself rejects renaming/archiving a system column — API-safe (ISC-121)" do
    assert_raises(ActiveRecord::RecordInvalid) { @done.update!(title: "Nope") }
    assert_raises(ActiveRecord::RecordInvalid) { @done.trash! }
    assert_raises(ActiveRecord::RecordInvalid) { @done.archive! }
  end
end
