require "test_helper"

# 2026-11-03 — une mission des Food Forest Heroes : ses règles et ses lignes
# (résultats attendus, indicateurs, photos légendées).
class MissionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  def mission(**attrs)
    Mission.new({ hub: @hub, title: "Coordonner Semisto Experience", places: 2 }.merge(attrs))
  end

  test "une mission simple est valide, publiée dès qu'elle est à pourvoir" do
    m = mission
    assert m.save
    assert_equal "open", m.status
    assert m.published_at.present?
    assert_nil m.completed_at
  end

  test "le titre, les places, le chantier et les dates sont contrôlés" do
    m = mission(title: " ", places: 0, category: "danse", starts_on: Date.new(2026, 12, 1), ends_on: Date.new(2026, 11, 1))
    assert_not m.valid?
    assert_includes m.errors.attribute_names, :title
    assert_includes m.errors.attribute_names, :places
    assert_includes m.errors.attribute_names, :category
    assert_equal [ "doit venir après le début." ], m.errors[:ends_on]
  end

  test "accomplie : la date est posée, et retirée si on rouvre" do
    m = mission
    m.save!
    m.update!(status: "completed")
    assert m.completed_at.present?
    m.update!(status: "open")
    assert_nil m.completed_at
  end

  test "le référent doit être du hub" do
    stranger = Member.create!(email: "inconnu-mission@example.org", name: "Inconnu")
    m = mission(referent: stranger)
    assert_not m.valid?
    assert_equal [ "doit être membre du hub." ], m.errors[:referent_id]
    assert mission(referent: members(:one_member)).valid?
  end

  test "les lignes : créer, corriger, réordonner, retirer" do
    m = mission
    m.assign_rows(outcomes: { "a" => { "title" => "3 visites par mois" }, "b" => { "title" => "" }, "c" => { "title" => "Un bilan", "achieved" => "1" } },
                  indicators: { "a" => { "name" => "Arbres plantés", "unit" => "arbres", "target" => "300", "value" => "120" } })
    m.save!
    assert_equal [ "3 visites par mois", "Un bilan" ], m.outcomes.reload.map(&:title)
    assert m.outcomes.last.achieved?
    indicator = m.indicators.reload.first
    assert_equal 40, indicator.percent

    first, second = m.outcomes.to_a
    m.reload.assign_rows(outcomes: { "x" => { "id" => second.id.to_s, "title" => "Un bilan", "achieved" => "0" },
                                     "y" => { "id" => first.id.to_s, "title" => "4 visites par mois" } },
                         indicators: {})
    m.save!
    assert_equal [ "Un bilan", "4 visites par mois" ], m.outcomes.reload.map(&:title)
    assert_not m.outcomes.first.achieved?
    assert_equal 0, m.indicators.reload.count
  end

  test "les photos gardent leur légende et leur ordre" do
    m = mission
    file = -> { Rack::Test::UploadedFile.new(file_fixture("avatar.png"), "image/png") }
    m.assign_rows(photos: { "a" => { "image" => file.call, "caption" => "La grainothèque" }, "b" => { "image" => file.call, "caption" => "Le chantier" } })
    m.save!
    assert_equal [ "La grainothèque", "Le chantier" ], m.photos.reload.map(&:caption)

    a, b = m.photos.to_a
    m.reload.assign_rows(photos: { "1" => { "id" => b.id.to_s, "caption" => "Le chantier d'octobre" } })
    m.save!
    assert_equal [ "Le chantier d'octobre" ], m.photos.reload.map(&:caption)
    assert_not MissionPhoto.exists?(a.id)
  end

  test "un membre ne lève la main qu'une fois" do
    m = mission
    m.save!
    m.interests.create!(member: members(:two_member), note: "Libre le samedi")
    assert_not m.interests.build(member: members(:two_member)).valid?
  end
end
