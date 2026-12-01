require "test_helper"

# ISC-1385/1392 (#1326) — les invariants de la carte publique, AU MODÈLE.
# Ils y vivent et pas au contrôleur parce que ce geste a deux portes : le
# panneau de l'éditeur et `POST /api/v1/recordings`. Une garde écrite à l'écran
# est une garde que l'API contourne.
class PlanPublicationTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt de Beauvechain", kind: "design",
                              creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)
    @version = compose_version!(kind: "named", title: "V1")
  end

  test "PlanPublication est au registre des recordables" do
    assert_includes Recording::RECORDABLE_TYPES, "PlanPublication"
  end

  test "le slug se dérive du nom du projet, translittéré" do
    assert_equal "jardin-foret-de-beauvechain", PlanPublication.slug_for(@design.name)
  end

  test "un slug déjà pris reçoit un suffixe" do
    publish!(slug: "jardin-foret-de-beauvechain")
    assert_equal "jardin-foret-de-beauvechain-2", PlanPublication.slug_for(@design.name)
  end

  test "un slug réservé ou mal formé est refusé" do
    %w[api up plans Jardin_Forêt ab -mauvais mauvais- deux--tirets].each do |mauvais|
      publication = build(slug: mauvais)
      assert_not publication.valid?, "« #{mauvais} » aurait dû être refusé"
      assert publication.errors[:slug].any? || publication.errors[:base].any?
    end
  end

  test "le slug est unique GLOBALEMENT — l'URL ne porte aucun hub" do
    publish!(slug: "le-plan")
    autre_hub = hubs(:catalunya)
    autre_design = Project.create!(hub: autre_hub, name: "Autre", kind: "design", creator: @user, access: "all_access")
    autre_scene = Recording.compose!(bucket: autre_design, creator: @user,
                                     recordable: Concept.new(width_m: 5, height_m: 5), title: "Concept")
    autre_version = Recording.compose!(bucket: autre_design, creator: @user, parent: autre_scene,
                                       recordable: DesignVersion.new(kind: "named", snapshot: {}, metrics: {}),
                                       title: "V1")

    doublon = PlanPublication.new(design_version: autre_version.recordable, design_project_id: autre_design.id,
                                  slug: "le-plan", published_at: Time.current)
    assert_not doublon.valid?
    assert doublon.errors[:slug].any?
  end

  test "publier une version AUTO est refusé" do
    auto = compose_version!(kind: "auto", title: "Avant restauration")
    publication = PlanPublication.new(design_version: auto.recordable, design_project_id: @design.id,
                                      slug: "un-plan", published_at: Time.current)
    assert_not publication.valid?
    assert publication.errors[:design_version].any?
  end

  test "une seconde publication ACTIVE sur le même design est refusée" do
    publish!(slug: "premiere")
    seconde = build(slug: "seconde")
    assert_not seconde.valid?
    assert seconde.errors[:base].any?
  end

  test "retirer la publication libère la place — et garde le slug" do
    publication = publish!(slug: "premiere")
    publication.unpublish!
    assert_not publication.active?
    assert build(slug: "seconde").valid?, "une publication retirée ne doit plus bloquer"
  end

  test "renommer l'adresse laisse l'ancienne rediriger, puis l'oublie après 30 jours" do
    publication = publish!(slug: "ancienne-adresse")
    publication.rename_slug!("nouvelle-adresse")

    assert_equal [ publication, :ok ], PlanPublication.resolve("nouvelle-adresse")
    assert_equal [ publication, :moved ], PlanPublication.resolve("ancienne-adresse")

    travel 31.days do
      assert_equal [ nil, :missing ], PlanPublication.resolve("ancienne-adresse")
    end
  end

  test "une adresse inconnue est :missing, une adresse retirée est :gone" do
    publication = publish!(slug: "un-plan")
    assert_equal [ nil, :missing ], PlanPublication.resolve("jamais-vu")
    publication.unpublish!
    assert_equal [ publication, :gone ], PlanPublication.resolve("un-plan")
  end

  test "la publication est un enfant spine de la SCÈNE, jamais d'ailleurs" do
    orpheline = Recording.new(bucket: @design, creator: @user, parent: nil,
                              recordable: build(slug: "orpheline"), title: "Orpheline")
    assert_not orpheline.valid?
    assert_match(/scène/, orpheline.errors.full_messages.join(" "))
  end

  private

  def compose_version!(kind:, title:)
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: DesignVersion.new(kind: kind, snapshot: {}, metrics: {}), title: title)
  end

  def build(slug:)
    PlanPublication.new(design_version: @version.recordable, design_project_id: @design.id,
                        slug: slug, published_at: Time.current)
  end

  def publish!(slug:)
    publication = build(slug: slug)
    Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                       recordable: publication, title: slug)
    publication
  end
end
