require "test_helper"

# ISC-221 — la saisie de palette est assistée par le catalogue Planto, et un nom
# qui EST une variété du catalogue rattache l'item automatiquement.
class PaletteVarietySuggestTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "design", creator: @user, access: "all_access")
    @palette = @project.install_tool!(kind: "palette", name: "Palette", creator: @user).root_recording

    species = Plant::Species.create!(latin_name: "Sambucus nigra", plant_type: "shrub")
    @variety = Plant::Variety.create!(species: species, latin_name: "Sambucus nigra 'Haschberg'",
                                      common_names_fr: "Sureau noir Haschberg")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "suggestions match on latin and common names" do
    get planto_variety_suggestions_path(q: "Haschberg")

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body.size
    assert_equal "Sambucus nigra 'Haschberg'", body.first["latin_name"]
    assert_equal "Sureau noir Haschberg", body.first["common_names_fr"]
  end

  # Deux caractères minimum : sur un catalogue de milliers d'entrées, « S » ne
  # renseigne personne et coûte une requête à chaque frappe.
  test "a one-letter query returns nothing" do
    get planto_variety_suggestions_path(q: "S")

    assert_equal [], JSON.parse(response.body)
  end

  test "suggestions require a signed-in user" do
    sign_out
    get planto_variety_suggestions_path(q: "Sambucus")

    assert_response :redirect
  end

  # Le rattachement se fait sur le nom, sans champ caché à tenir synchronisé.
  test "an item named exactly like a catalogue variety is attached to it" do
    post palette_palette_items_path(@palette),
         params: { palette_item: { name: "sambucus nigra 'haschberg'", strata: "shrub" } }

    item = PaletteItem.order(:created_at).last
    assert_equal @variety.id, item.variety_id
    assert item.catalogued?
  end

  # La saisie libre reste pleinement valide : sans elle, impossible de noter une
  # espèce que le catalogue ne connaît pas encore.
  test "an item named outside the catalogue stays free text" do
    post palette_palette_items_path(@palette),
         params: { palette_item: { name: "Asimina triloba", strata: "sub_canopy" } }

    item = PaletteItem.order(:created_at).last
    assert_nil item.variety_id
    assert_equal "Asimina triloba", item.name
  end

  test "the palette form exposes the catalogue datalist" do
    get palette_path(@palette)

    assert_response :success
    assert_select "[data-testid=palette-item-name][list=variety-suggestions]"
    assert_select "datalist#variety-suggestions"
  end
end
