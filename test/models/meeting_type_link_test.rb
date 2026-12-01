require "test_helper"

# ISC-1564→1566 — le lien utile d'un type de réunion : deux formes d'adresse et
# pas une de plus, un hub atteint par le type, un ordre qui se tient.
class MeetingTypeLinkTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Design Morning")
  end

  def lien(url, label: "Dossier")
    @type.links.build(label: label, url: url)
  end

  test "accepte une adresse http(s) avec hôte et un chemin interne" do
    [ "https://drive.google.com/drive/folders/abc", "http://exemple.org", "HTTPS://Exemple.org/x?y=1#z",
      "/projects/12", "/meeting_types/3?x=1", "/" ].each do |url|
      assert lien(url).valid?, "#{url} devrait être accepté"
    end
  end

  test "refuse javascript:, data:, le protocole implicite et tout le reste" do
    [ "javascript:alert(1)", "JavaScript:alert(1)", " javascript:alert(1)", "data:text/html,<script>x</script>",
      "vbscript:msgbox", "mailto:hello@semisto.org", "ftp://exemple.org", "//evil.example/x", "/\\evil.example",
      "projects/12", "https://", "http:///x", "https://exemple.org/a b", "/a\tb", "java\nscript:alert(1)" ].each do |url|
      record = lien(url)
      assert_not record.valid?, "#{url.inspect} devrait être refusé"
      assert_includes record.errors.attribute_names, :url
    end
  end

  test "le message de refus est en français" do
    record = lien("javascript:alert(1)")
    record.validate
    assert_match(/Adresse doit commencer par http/, record.errors.full_messages.to_sentence)
  end

  test "exige un libellé, borne libellé et adresse, nettoie les espaces" do
    assert_not lien("https://a.org", label: "  ").valid?
    assert_not lien("https://a.org", label: "x" * 121).valid?
    assert_not lien("https://a.org/#{"x" * 2000}").valid?
    record = lien("  https://a.org  ", label: "  Dossier   partagé ")
    assert record.valid?
    assert_equal "https://a.org", record.url
    assert_equal "Dossier partagé", record.label
  end

  test "le hub est celui du type — régime :hub via le type" do
    record = @type.links.create!(label: "Suivi", url: "/projects/1")
    assert_equal @hub, record.hub
    assert_equal :hub, MeetingTypeLink.scope_regime
    assert_equal :meeting_type, MeetingTypeLink.scope_regime_via
  end

  test "un nouveau lien se pose en dernier, et la liste du type suit la position" do
    a = @type.links.create!(label: "A", url: "/a")
    b = @type.links.create!(label: "B", url: "/b")
    c = @type.links.create!(label: "C", url: "/c")
    assert_equal [ 0, 1, 2 ], [ a, b, c ].map(&:position)
    assert_equal %w[A B C], @type.links.reload.map(&:label)
  end

  test "monter et descendre échangent avec le voisin, et s'arrêtent aux bouts" do
    a = @type.links.create!(label: "A", url: "/a")
    b = @type.links.create!(label: "B", url: "/b")
    c = @type.links.create!(label: "C", url: "/c")

    assert c.move!("up")
    assert_equal %w[A C B], @type.links.reload.map(&:label)
    assert a.reload.move!("down")
    assert_equal %w[C A B], @type.links.reload.map(&:label)
    assert_not c.reload.move!("up"), "le premier ne monte pas"
    assert_not b.reload.move!("down"), "le dernier ne descend pas"
    assert_equal %w[C A B], @type.links.reload.map(&:label)
    assert_not a.reload.move!("sideways"), "une direction inconnue ne bouge rien"
    assert_equal %w[C A B], @type.links.reload.map(&:label)
  end

  test "une liste aux positions en double se remet d'aplomb au premier geste" do
    a = @type.links.create!(label: "A", url: "/a")
    b = @type.links.create!(label: "B", url: "/b")
    b.update_columns(position: 0)
    assert b.reload.move!("up")
    assert_equal %w[B A], @type.links.reload.map(&:label)
    assert_equal [ 0, 1 ], @type.links.reload.map(&:position)
  end

  test "interne : un chemin, ou une adresse sur notre hôte ; externe sinon" do
    assert lien("/projects/1").internal?
    assert lien("https://app.semisto.org/projects/1").internal?("app.semisto.org")
    assert lien("https://www.app.semisto.org/x").internal?("app.semisto.org")
    assert_not lien("https://drive.google.com/x").internal?("app.semisto.org")
  end

  test "supprimer le type emporte ses liens" do
    @type.links.create!(label: "A", url: "/a")
    assert_difference -> { MeetingTypeLink.count }, -1 do
      @type.destroy!
    end
  end
end
