require "test_helper"

# « Calendriers à afficher » (Michael, 2026-10-28) : la liste des projets n'est
# plus à plat. Les projets actifs sont rangés sous leur pôle, dans l'ordre des
# pastilles, et chaque intitulé coche ou décoche tout son groupe d'un clic. Les
# projets archivés restent en bas, sous leur propre intitulé.
class CalendarProjectsModalGroupsTest < ActionDispatch::IntegrationTest
  setup do
    @hub    = hubs(:wallonie)
    @patron = users(:one)
    @hub.ensure_default_poles!
    @pole_academy = @hub.poles.find_by!(canonical_key: "academy")
    @pole_design  = @hub.poles.find_by!(canonical_key: "design_lab")

    @cursus  = projet("Cursus 2026-2027", pole: @pole_academy)
    @leffe   = projet("Abbaye de Leffe", pole: @pole_design)
    @brakel  = projet("Brakel", pole: @pole_design)
    @hq      = projet("Semisto HQ")
    @ancien  = projet("Plantation Beauvechain", pole: @pole_design)
    @ancien.archive!

    sign_in_as @patron
    post switch_hub_path(@hub)
  end

  def projet(name, pole: nil)
    p = Project.create!(hub: @hub, name: name, kind: "circle", access: "all_access",
                        creator: @patron, pole: pole)
    p.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
    p
  end

  # { "ACADEMY" => ["Cursus 2026-2027", …], … } d'après la modale rendue.
  def groupes
    modal = css_select("[data-testid=calendar-projects-modal]").first
    current = nil
    modal.css("li").each_with_object({}) do |li, acc|
      if li["data-testid"] == "calendar-project-group"
        current = li.css("span").first.text.squish
        acc[current] = []
      elsif current && (name = li.at_css("[data-testid=calendar-project-filter]"))
        acc[current] << name.text.squish
      end
    end
  end

  def bascule(title)
    css_select("[data-testid=calendar-project-group]")
      .find { |li| li.css("span").first.text.squish == title }
      .at_css("[data-testid=calendar-group-toggle]")
  end

  def ids_de(link)
    Rack::Utils.parse_nested_query(URI(link["href"]).query)["project_ids"].to_a.map(&:to_i)
  end

  test "les projets actifs sont rangés sous leur pôle, les archivés en bas" do
    get calendar_path(ancienne: 1)
    assert_response :success
    g = groupes
    assert_includes g[@pole_academy.label], "Cursus 2026-2027"
    assert_includes g[@pole_design.label], "Abbaye de Leffe"
    assert_includes g[@pole_design.label], "Brakel"
    assert_includes g["Transversal"], "Semisto HQ"
    assert_equal [ "Plantation Beauvechain" ], g["Projets archivés"]
    refute_includes g[@pole_design.label], "Plantation Beauvechain"
    assert_equal "Projets archivés", g.keys.last
    expected = @controller.view_assigns["pole_keys"].map { |k| @controller.view_assigns["pole_labels"][k] }
    assert_equal expected, g.keys[0...-1], "les groupes suivent l'ordre des pastilles de pôle"
  end

  test "sans filtre, l'intitulé décoche tout le groupe" do
    get calendar_path(ancienne: 1)
    link = bascule(@pole_design.label)
    assert_equal "Tout décocher", link.text.squish
    ids = ids_de(link)
    refute_includes ids, @leffe.id
    refute_includes ids, @brakel.id
    assert_includes ids, @cursus.id
    assert_includes ids, @hq.id
  end

  test "un groupe partiellement coché se coche en entier" do
    get calendar_path(project_ids: [ @cursus.id, @leffe.id ], ancienne: 1)
    link = bascule(@pole_design.label)
    assert_equal "Tout cocher", link.text.squish
    assert_equal [ @cursus.id, @leffe.id, @brakel.id ].sort, ids_de(link).sort

    link = bascule(@pole_academy.label)
    assert_equal "Tout décocher", link.text.squish
    assert_equal [ @leffe.id ], ids_de(link)
  end
end
