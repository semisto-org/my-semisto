require "test_helper"

# F8 (retour d'usage de Michael, 2026-08-12) — PRÉCISER LA VARIÉTÉ d'un specimen
# déjà en palette. Le geste n'existait pas : le rattachement botanique se
# choisissait à l'ajout et plus jamais après. C'est le manque que les données
# avaient déjà prouvé — l'import 7b.3 avait perdu `variety_name`, produisant 26
# faux doublons et 117 cultivars à restituer à la main en prod.
#
# Quatre chemins tenus ici : le cultivar du catalogue (le lien), le cultivar
# absent du catalogue (le nom latin complet, convention du rake de
# restitution), le rattachement d'une espèce à un specimen en texte libre, et
# le retour à l'espèce seule.
class ConceptioVarietyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")

    @species = Plant::Species.create!(latin_name: "Rubus idaeus", common_names_fr: "Framboisier")
    @fallgold = Plant::Variety.create!(latin_name: "Fallgold", species: @species)
    @glen_dee = Plant::Variety.create!(latin_name: "Glen Dee", species: @species)

    @framboisier = compose(PaletteItem.new(name: "Rubus idaeus", common_name: "Framboisier",
                                           strata: "shrub", plant_species: @species))
    @libre = compose(PaletteItem.new(name: "Plante notée à la main", strata: "herbaceous"))

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose(recordable)
    Recording.compose!(bucket: @design, creator: @user, recordable: recordable, title: recordable.display_name)
  end

  def palette_path(**params) = project_conception_editor_path(@design, tab: "palette", **params)

  test "the palette table carries the trigger and the picker frame" do
    get palette_path

    assert_response :success
    assert_select "turbo-frame#palette-variety-picker"
    assert_select "[data-testid=variety-trigger-#{@framboisier.id}]"
  end

  test "the picker lists the cultivars of the specimen's species" do
    get variety_conception_palette_item_path(@framboisier)

    assert_response :success
    assert_select "[data-testid=variety-picker]"
    assert_select "[data-testid=variety-option-#{@fallgold.id}]"
    assert_select "[data-testid=variety-option-#{@glen_dee.id}]"
    # L'exemple du champ libre parle DE CE specimen, pas d'un modèle abstrait.
    assert_select "span", text: /Rubus idaeus 'Fallgold'/
  end

  test "choosing a catalogue cultivar links the variety and adopts its full latin name" do
    patch conception_palette_item_path(@framboisier), params: {
      palette_item: { variety_id: @fallgold.id }, view: "selection"
    }

    assert_response :see_other
    item = @framboisier.reload.recordable.reload
    assert_equal @fallgold.id, item.variety_id
    assert_equal "Rubus idaeus 'Fallgold'", item.name
    assert_equal @species.id, item.species_id, "l'espèce suit le cultivar choisi"
  end

  test "a cultivar absent from the catalogue is written as a full latin name" do
    patch conception_palette_item_path(@framboisier), params: {
      palette_item: { cultivar: "Tulamagic" }, view: "selection"
    }

    item = @framboisier.reload.recordable.reload
    assert_nil item.variety_id
    assert_equal "Rubus idaeus 'Tulamagic'", item.name
    assert_equal @species.id, item.species_id, "le specimen garde son espèce"
  end

  test "an apostrophe typed in the cultivar does not break the latin name" do
    patch conception_palette_item_path(@framboisier), params: {
      palette_item: { cultivar: "L'Automne" }, view: "selection"
    }

    assert_equal "Rubus idaeus 'LAutomne'", @framboisier.reload.recordable.reload.name
  end

  test "a free-text specimen gets attached to a catalogue species" do
    get variety_conception_palette_item_path(@libre)
    assert_select "[data-testid=variety-no-species]"

    get variety_conception_palette_item_path(@libre, q: "Rubus")
    assert_select "[data-testid=species-option-#{@species.id}]"

    patch conception_palette_item_path(@libre), params: {
      palette_item: { species_id: @species.id }, view: "selection"
    }

    item = @libre.reload.recordable.reload
    assert_equal @species.id, item.species_id
    assert_equal "Rubus idaeus", item.name
    assert_equal "Framboisier", item.common_name, "le nom d'usage vient du catalogue quand il manquait"
    assert item.catalogued?, "un specimen rattaché à une espèce est chiffrable"
    assert_equal "Framboisier", @libre.reload.title,
                 "le titre du recording suit le specimen — sinon la recherche et l'activité mentent"
  end

  test "returning to the species alone drops the cultivar" do
    @framboisier.recordable.update!(variety: @fallgold)
    assert_equal "Rubus idaeus 'Fallgold'", @framboisier.recordable.reload.name

    patch conception_palette_item_path(@framboisier), params: {
      palette_item: { variety_id: "" }, view: "selection"
    }

    item = @framboisier.reload.recordable.reload
    assert_nil item.variety_id
    assert_equal "Rubus idaeus", item.name
  end

  # #1059 (ISC-949/950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION.
  #
  # Le specimen d'un chantier coordonné se CONSULTE (le tiroir « Préciser la
  # variété » s'ouvre en lecture) mais ne se rattache pas : un non-membre ne
  # change pas la botanique du chantier d'un autre.
  test "a specimen of a coordinated design is read, never relinked" do
    elsewhere = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: users(:two), access: "invite_only")
    item = Recording.compose!(bucket: elsewhere, creator: users(:two),
                              recordable: PaletteItem.new(name: "Malus domestica", strata: "canopy"), title: "Pommier")
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get variety_conception_palette_item_path(item)
    assert_response :success

    patch conception_palette_item_path(item), params: { palette_item: { variety_id: @fallgold.id } }
    assert_not response.successful?
    assert_nil item.recordable.reload.variety_id, "le rattachement botanique n'a pas bougé"
  end

  # #1089 (ISC-970→972) A RENDU CE REFUS UNIFORME, et c'est une bonne nouvelle.
  #
  # Quand #1059 a écrit cette probe, elle devait constater un écart : sur les
  # gestes du canvas — montés à plat, hors du bloc `designs` — le refus de GRANT
  # (302 vers `/`) tombait AVANT le scoping projet, là où les écrans par design
  # rendaient 404. Deux formes pour le même refus, selon la route.
  #
  # #1089 avait neutralisé le grant sur ces contrôleurs (`Conceptio::ProjectGoverned`) ;
  # la Phase 4 de l'epic #1014 (ISC-848) a retiré la cause plutôt que le symptôme —
  # ils sont sortis de la lentille (`Conception::BaseController`, sous `/conception/…`)
  # et le module a disparu avec. Le grant ne garde plus la porte, c'est le PROJET qui répond. La probe revient
  # donc à la seule réponse qui vaille — **404, ni membre ni porteur du grant,
  # partout**. C'est la question 1 de la règle écrite en tête de
  # `ConceptionEditorRole`.
  test "a specimen of another design is a 404 without membership nor grant" do
    elsewhere = Project.create!(hub: @hub, name: "Autre design", kind: "design", creator: users(:two), access: "invite_only")
    item = Recording.compose!(bucket: elsewhere, creator: users(:two),
                              recordable: PaletteItem.new(name: "Malus domestica", strata: "canopy"), title: "Pommier")
    foreign = User.create!(email_address: "etranger.variete@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: foreign, hub: @hub, role: "member")

    sign_in_as foreign
    post switch_hub_path(@hub)
    get variety_conception_palette_item_path(item)
    assert_response :not_found
  end

  test "a reader cannot relink a specimen" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }

    patch conception_palette_item_path(@framboisier), params: {
      palette_item: { variety_id: @fallgold.id }, view: "selection"
    }

    assert_nil @framboisier.reload.recordable.reload.variety_id
  end
end
