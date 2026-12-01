require "test_helper"

# 7b.4-V1 — les gardes de SPINE de la composition (patron ISC-26/ISC-443) : une
# ligne ne pointe qu'un item de la palette de SON projet, et un item n'apparaît
# qu'une fois par patch. Prouvé par le chemin API polymorphe — celui qu'un
# client forgé emprunterait.
class PatchCompositionSpineTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Jardin-forêt école", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @concept = Recording.compose!(bucket: @project, creator: @user,
                                  recordable: Concept.new, title: "Plan")
    @patch = Recording.compose!(bucket: @project, creator: @user, parent: @concept,
                                recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 0.5, 0 ], [ 0.5, 0.5 ] ]),
                                title: "Verger")
    @item = Recording.compose!(bucket: @project, creator: @user,
                               recordable: PaletteItem.new(strata: "shrub", name: "Ribes nigrum"),
                               title: "Ribes nigrum").recordable
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: [ "projecto" ])
  end

  def create_line(palette_item_id, parent: @patch)
    post "/api/v1/recordings",
         params: { type: "PatchItem", project_id: @project.id, parent_id: parent.id,
                   title: "ligne", palette_item_id: palette_item_id, quantity: 12 },
         headers: { "Authorization" => "Bearer #{@token.raw_token}" }
  end

  test "a composition line composes through the polymorphic API" do
    assert_difference -> { PatchItem.count }, 1 do
      create_line(@item.id)
    end
    assert_response :created
    line = PatchItem.last
    assert_equal 12, line.quantity
    assert_equal @patch.id, line.recording.parent_id
  end

  test "an item from another project is refused at the spine" do
    autre = Project.create!(hub: @hub, name: "Autre jardin", kind: "design", creator: @user)
    autre.project_memberships.create!(user: @user)
    etranger = Recording.compose!(bucket: autre, creator: @user,
                                  recordable: PaletteItem.new(strata: "shrub", name: "Sureau"),
                                  title: "Sureau").recordable

    assert_no_difference -> { PatchItem.count } do
      create_line(etranger.id)
    end
    assert_response :unprocessable_content
  end

  test "the same palette item cannot enter a patch twice" do
    create_line(@item.id)
    assert_response :created

    assert_no_difference -> { PatchItem.count } do
      create_line(@item.id)
    end
    assert_response :unprocessable_content
  end
end
